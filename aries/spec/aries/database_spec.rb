require "fileutils"
require "aries/database"

RSpec.describe Aries::Database do
  context "Connected database" do
    before :all do
      @db = Aries::Database.new "abcd"
    end

    after :all do
      FileUtils.remove_dir(File.dirname(@db.path))
    end

    it "can add records" do
      @db.append "abc", "name", "Jane Doe"
      @db.append "abc", "confidence", "uncertain"
      @db.append "abc", "type", "person"
      @db.append "def", "parent", "abc"
      @db.append "def", "name", "John Smith"
      @db.append "def", "type", "person"
    end
    
    it "can get a record" do
      expect(@db.get("def").keys).to include("parent")
    end
    
    it "can do basic query" do
      expect(@db.first({parent: "abc"}.transform_keys(&:to_s))[:name]).to eq("John Smith")
    end

    it "can do a basic datalog query" do
      query = {
        find: [:e?],
        where: [:e?, :name, "John Smith"]
      }

      expect(@db.datalog(query)).to eq([["def"]])
    end

    it "can do a complex datalog query" do
      query = {
        find: [:descendant?, :name?],
        where: [
          [:e?, :name, "Jane Doe"],
          [:descendant?, :parent, :e?],
          [:descendant?, :name, :name?]
        ]
      }

      expected = [["def", "John Smith"]]

      expect(@db.datalog(query)).to eq(expected)
    end

    it "can do a complex datalog query knowing only the value" do
      query = {
        find: [:descendant?],
        where: [
          [:e?, :attribute?, "uncertain"],
          [:descendant?, :parent, :e?]
        ]
      }

      expected = [["def"]]

      expect(@db.datalog(query)).to eq(expected)
    end

    it "can return multiple different values" do
      query = {
        find: [:e?],
        where: [
          [:e?, :type, "person"]
        ]
      }

      expected = [["abc"], ["def"]]
      expect(@db.datalog(query)).to eq(expected)
    end
    
    it "can do case insensitive querying" do
      query = {
        find: [:e?],
        where: [
          [:e?, :name, "jane doe"]
        ]
      }
                                
      expected = [["abc"]]
                                                
      expect(@db.datalog(query)).to eq(expected)
    end

    it "can map new keys in resulting hashes" do
      query = {
        find: [:e?, :name?],
        keys: ["id", "firstname-lastname"],
        where: [
          [:e?, :parent, "abc"],
          [:e?, :name, :name?]
        ]
      }

      expected = [
        {
          "id" => "def",
          "firstname-lastname" => "John Smith"
        }
      ]

      expect(@db.datalog(query)).to eq(expected)
    end
  end
end
